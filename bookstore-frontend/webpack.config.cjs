const path = require('node:path');
const webpack = require('webpack');
const HtmlWebpackPlugin = require('html-webpack-plugin');
const MiniCssExtractPlugin = require('mini-css-extract-plugin');
const CopyPlugin = require('copy-webpack-plugin');

module.exports = (_, argv) => {
  const production = argv.mode === 'production';
  const apiOrigin = process.env.API_BASE_URL || '';
  if (apiOrigin) {
    const url = new URL(apiOrigin);
    if (!['http:', 'https:'].includes(url.protocol) || url.username || url.password || url.pathname !== '/' || url.search || url.hash) {
      throw new Error('API_BASE_URL 必须是无路径的接口来源，例如 https://api.example.com');
    }
  }
  return {
    entry: './src/app.js',
    output: {path: path.resolve(__dirname, 'dist'), filename: 'assets/app.[contenthash:8].js', publicPath: '/', clean: true},
    devtool: production ? false : 'eval-cheap-module-source-map',
    module: {rules: [{test: /\.s?css$/, use: [MiniCssExtractPlugin.loader, {loader: 'css-loader', options: {url: false}}, 'sass-loader']}]},
    plugins: [
      new webpack.DefinePlugin({__API_BASE_URL__: JSON.stringify(apiOrigin.replace(/\/$/, ''))}),
      new HtmlWebpackPlugin({template: './src/index.html', scriptLoading: 'defer'}),
      new MiniCssExtractPlugin({filename: 'assets/app.[contenthash:8].css'}),
      new CopyPlugin({patterns: [{from: 'public', to: '.'}]})
    ],
    devServer: {
      host: '127.0.0.1', port: 5173, hot: true, open: false, historyApiFallback: true,
      proxy: [{context: ['/api'], target: process.env.BOOKSTORE_API_PROXY || 'http://127.0.0.1:8080', changeOrigin: false}],
      client: {overlay: {errors: true, warnings: false}}
    },
    performance: {hints: false}
  };
};
